<?php
/**
 * "Edit" admin controller for {Vendor}\{Module} entity {Entity}.
 * Target: {Vendor}/{Module}/Controller/Adminhtml/{Entity}/Edit.php
 *
 * The DataProvider (not the registry) feeds the UI form; this controller only guards the
 * missing-entity case and sets the page title. Verify the repository method name matches the
 * actual interface (getById vs get).
 */
declare(strict_types=1);

namespace {Vendor}\{Module}\Controller\Adminhtml\{Entity};

use Magento\Backend\App\Action;
use Magento\Backend\App\Action\Context;
use Magento\Framework\App\Action\HttpGetActionInterface;
use Magento\Framework\Controller\ResultFactory;
use Magento\Framework\Controller\ResultInterface;
use Magento\Framework\Exception\NoSuchEntityException;
use {Vendor}\{Module}\Api\{Entity}RepositoryInterface;

/**
 * Admin {Entity} edit form controller.
 */
class Edit extends Action implements HttpGetActionInterface
{
    public const ADMIN_RESOURCE = '{Vendor}_{Module}::{entity}';

    /**
     * @param \Magento\Backend\App\Action\Context $context
     * @param \{Vendor}\{Module}\Api\{Entity}RepositoryInterface $repository
     */
    public function __construct(
        Context $context,
        private readonly {Entity}RepositoryInterface $repository,
    ) {
        parent::__construct($context);
    }

    /**
     * Render the edit form, or redirect when the requested entity no longer exists.
     *
     * @return \Magento\Framework\Controller\ResultInterface
     */
    public function execute(): ResultInterface
    {
        $id = (int) $this->getRequest()->getParam('{entity}_id');

        if ($id) {
            try {
                $this->repository->getById($id);
            } catch (NoSuchEntityException $e) {
                $this->messageManager->addErrorMessage(__('This {Entity} no longer exists.'));
                return $this->resultRedirectFactory->create()->setPath('*/*/');
            }
        }

        /** @var \Magento\Backend\Model\View\Result\Page $page */
        $page = $this->resultFactory->create(ResultFactory::TYPE_PAGE);
        $page->setActiveMenu('{Vendor}_{Module}::{entity}');
        $page->getConfig()->getTitle()->prepend($id ? __('Edit {Entity}') : __('New {Entity}'));

        return $page;
    }
}
