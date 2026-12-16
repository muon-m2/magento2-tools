<?php

declare(strict_types=1);

namespace {Vendor}\{ModuleName}\Ui\DataProvider;

use Magento\Framework\App\Request\DataPersistorInterface;
use Magento\Ui\DataProvider\AbstractDataProvider;
use {Vendor}\{ModuleName}\Model\ResourceModel\{EntityName}\Collection;
use {Vendor}\{ModuleName}\Model\ResourceModel\{EntityName}\CollectionFactory;

/**
 * Form data provider for the {EntityName} edit form.
 *
 * Referenced by admin-ui-component-form.xml. getData() returns the FORM shape
 * ([entity_id => row]) — one record keyed by id — which is what Magento_Ui/js/form/provider
 * expects. Do NOT use this class as a grid dataSource (use {EntityName}DataProvider for that).
 */
class {EntityName}FormDataProvider extends AbstractDataProvider
{
    /**
     * @var array<int|string, array<string, mixed>>
     */
    private array $loadedData = [];

    /**
     * @param string $name
     * @param string $primaryFieldName
     * @param string $requestFieldName
     * @param \{Vendor}\{ModuleName}\Model\ResourceModel\{EntityName}\CollectionFactory $collectionFactory
     * @param \Magento\Framework\App\Request\DataPersistorInterface $dataPersistor
     * @param mixed[] $meta
     * @param mixed[] $data
     */
    public function __construct(
        string $name,
        string $primaryFieldName,
        string $requestFieldName,
        CollectionFactory $collectionFactory,
        private readonly DataPersistorInterface $dataPersistor,
        array $meta = [],
        array $data = []
    ) {
        parent::__construct($name, $primaryFieldName, $requestFieldName, $meta, $data);
        $this->collection = $collectionFactory->create();
    }

    /**
     * Get the edited record keyed by entity_id (form shape).
     *
     * A failed save of a new record is keyed by '' because the UI form looks its data up by the
     * entity_id request parameter, which the "new" form does not have.
     *
     * @return array<int|string, array<string, mixed>>
     */
    public function getData(): array
    {
        if (!empty($this->loadedData)) {
            return $this->loadedData;
        }

        /** @var Collection $collection */
        $collection = $this->getCollection();
        foreach ($collection->getItems() as $item) {
            $this->loadedData[(int) $item->getEntityId()] = $item->getData();
        }

        $persistedData = $this->dataPersistor->get('{vendor_lower}_{module_lower}_{entity}');
        if (is_array($persistedData) && $persistedData !== []) {
            $id = (int) ($persistedData['entity_id'] ?? 0);
            $this->loadedData[$id > 0 ? $id : ''] = $persistedData;
            $this->dataPersistor->clear('{vendor_lower}_{module_lower}_{entity}');
        }

        return $this->loadedData;
    }
}
