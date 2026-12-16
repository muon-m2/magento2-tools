<?php

declare(strict_types=1);

namespace {Vendor}\{ModuleName}\Controller\Adminhtml\{EntityName};

use Magento\Backend\App\Action;
use Magento\Backend\App\Action\Context;
use Magento\Backend\Model\View\Result\Forward;
use Magento\Backend\Model\View\Result\ForwardFactory;
use Magento\Framework\App\Action\HttpGetActionInterface;

/**
 * Admin {entity} "new" controller. The class is NewAction because `new` is a reserved word; the
 * URL action stays `new`.
 */
class NewAction extends Action implements HttpGetActionInterface
{
    public const ADMIN_RESOURCE = '{Vendor}_{ModuleName}::main';

    /**
     * @param \Magento\Backend\App\Action\Context $context
     * @param \Magento\Backend\Model\View\Result\ForwardFactory $forwardFactory
     */
    public function __construct(
        Context $context,
        private readonly ForwardFactory $forwardFactory,
    ) {
        parent::__construct($context);
    }

    /**
     * Forward to the edit form, which renders empty without an entity id.
     *
     * @return \Magento\Backend\Model\View\Result\Forward
     */
    public function execute(): Forward
    {
        return $this->forwardFactory->create()->forward('edit');
    }
}
